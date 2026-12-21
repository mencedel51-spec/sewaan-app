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
import '../../core/supabase_client.dart';
import '../../core/partner_notified_orders.dart';
import '../../core/partner_order_notifier.dart';
import '../../core/result.dart';
import '../maps/live_location_service.dart';
import '../notification/notification_bell.dart';
import '../../data/repositories/emergency_alert_repository.dart';
import '../../data/repositories/partner_repository.dart';
import 'accept_gate_check.dart';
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
  late Future<bool?> _complete;
  bool _polling = false;
  bool _onlineBusy = false;

  /// Pesanan yang sudah direspons (tidak pending lagi / diterima
  /// dari notifikasi): polling tidak boleh membunyikannya lagi.
  final Set<String> _respondedIds = {};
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
    _complete = _isProfileComplete();
    // JANGAN query dengan ID karangan ('__none__' bukan uuid:
    // server menolak 22P02 dan statistik selalu gagal dimuat,
    // temuan Riki 21 Des 2026). Tunggu profil, lalu muat pesanan
    // mitra itu; selama menunggu tampil '...' (bukan 0 palsu).
    _orders = Completer<Result<List<Map<String, dynamic>>>>().future;
    _profile.then((result) {
      if (!mounted) return;
      if (result is Ok<Map<String, dynamic>?> && result.value != null) {
        setState(() {
          _orders = _repo.myBookings(result.value!['id'] as String);
        });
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
      // Gerbang bersama fail-closed (build 68): HP + rekening wajib.
      final gateMessage = await checkPartnerAcceptGate();
      if (!mounted) return;
      if (gateMessage != null) {
        await PartnerOrderNotifier.instance.cancelNewOrder(action.bookingId);
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(gateMessage)));
        context.push('/partner/profil');
        return;
      }
      final result = await _repo.transitionBooking(
        bookingId: action.bookingId,
        toStatus: 'accepted',
      );
      if (!mounted) return;
      if (result.isOk) {
        await PartnerOrderNotifier.instance.cancelNewOrder(action.bookingId);
        _respondedIds.add(action.bookingId);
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
    if (!mounted) return;
    setState(() {
      // Kartu Lengkapi Nomor HP ikut diperbarui (build 68) —
      // dulu hanya dimuat sekali di initState.
      _complete = _isProfileComplete();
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
        error: 'Gagal memuat daftar yang sudah dinotifikasi.',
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
    // Kunci in-flight: dua polling tumpang tindih bisa membunyikan
    // ulang pesanan yang sudah direspons (build 68).
    if (_polling) return;
    _polling = true;
    try {
      await _pollNewOrdersInner(partnerId);
    } finally {
      _polling = false;
    }
  }

  Future<void> _pollNewOrdersInner(String partnerId) async {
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
    ).where((id) => !_respondedIds.contains(id)).toList();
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
      stepError ??= 'kotak masuk gagal dimuat';
    }
    // Phase 29: batalkan notifikasi orderan yang sudah tidak pending
    // (diterima/ditolak/dibatalkan pihak lain) supaya notifikasi
    // berhenti permanen setelah mitra memilih; tandai sudah
    // direspons supaya polling tidak menghidupkannya lagi.
    // Per-ID: satu pembatalan gagal tidak boleh menghentikan yang lain.
    for (final id in staleAlertedIds(
      pendingIds: pendingIds,
      notifiedIds: notifiedSet,
    )) {
      try {
        await PartnerOrderNotifier.instance.cancelNewOrder(id);
      } catch (e) {
        stepError ??= 'pembatalan notifikasi gagal';
        continue;
      }
      _respondedIds.add(id);
    }
    // Satu pesanan = satu bunyi: hanya pesanan pending yang BELUM
    // pernah dinotifikasi dan belum direspons yang dibunyikan.
    // Tidak ada pengulangan berkala. Gagal di satu pesanan tidak
    // boleh menghentikan yang lain.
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
      if (_respondedIds.contains(id)) continue;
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
        stepError ??= 'peringatan pesanan gagal dikirim';
        continue;
      }
      alerted++;
    }
    // Catat PERSISTEN sebelum refresh UI, supaya restart di tengah
    // jalan tidak membunyikan ulang pesanan yang sama.
    _notifiedIds = mergeNotifiedIds(existing: _notifiedIds, fresh: fresh);
    try {
      await PartnerNotifiedOrderStore.save(_notifiedIds);
    } catch (e) {
      stepError ??= 'daftar notifikasi gagal disimpan';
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
            error: 'layar pesanan masuk gagal dibuka',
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

  /// true = nomor HP terisi; false = terbukti belum terisi;
  /// null = belum bisa diperiksa (loading/error) — kartu TIDAK
  /// ditampilkan untuk null supaya tidak berkedip/menuduh.
  Future<bool?> _isProfileComplete() async {
    try {
      final uid = SewaanSupabase.userId;
      if (uid == null) return null;
      final user = await SewaanSupabase.client
          .from('users')
          .select('phone')
          .eq('id', uid)
          .maybeSingle();
      final phone = ((user?['phone'] as String?) ?? '').trim();
      return phone.isNotEmpty;
    } catch (_) {
      return null;
    }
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
            ),
            const SizedBox(height: 8),
            Card(
              color: const Color(0xFF006B4F),
              child: const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Promo SEWAAN — Voucher Indomaret Rp100.000 '
                  'tiap dua minggu untuk 5 mitra terbaik. '
                  'Upahmu utuh tanpa potongan.',
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ),
            const SizedBox(height: 12),
            const CreatorSupporterCard(),
            const SizedBox(height: 12),
            Card(
              color: const Color(0xFF006B4F),
              child: ListTile(
                leading: const Icon(
                  Icons.mark_chat_unread,
                  color: Colors.white,
                ),
                title: const Text(
                  'Pesan dari Admin',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                subtitle: const Text(
                  'Lihat dan balas pesan Admin SEWAAN di sini.',
                  style: TextStyle(color: Colors.white),
                ),
                trailing: const Icon(
                  Icons.chevron_right,
                  color: Colors.white,
                ),
                onTap: () => context.push('/partner/chat/bantuan'),
              ),
            ),
            const SizedBox(height: 12),
            FutureBuilder<bool?>(
              future: _complete,
              builder: (context, snap) {
                // Hanya tampil bila terbukti nomor HP belum terisi.
                if (snap.data != false) return const SizedBox.shrink();
                return Card(
              child: ListTile(
                leading: const Icon(Icons.phone_android),
                title: const Text('Lengkapi Nomor HP/WhatsApp'),
                subtitle: const Text(
                  'Nomor HP/WhatsApp wajib diisi supaya bisa '
                  'menerima pesanan; kartu ini hilang begitu nomor '
                  'HP terisi. Nomor rekening pencairan juga wajib '
                  'diisi di Profil Mitra sebelum menerima pesanan. '
                  'Hanya terlihat admin, tidak ditampilkan ke '
                  'pelanggan.',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () async {
                  await context.push('/partner/profil');
                  if (mounted) await _reload();
                },
              ),
                );
              },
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
    if (granted) return const SizedBox.shrink();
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


  Widget _dashboard(BuildContext context, Map<String, dynamic> profile) {
    final status = (profile['verification_status'] as String?) ?? 'pending';
    final rating = (profile['rating_avg'] as num?)?.toDouble();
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
        Text(
          rating == null
              ? 'Rating belum ada  -  $jobs pekerjaan selesai'
              : 'Rating ${rating.toStringAsFixed(1)}  -  '
                    '$jobs pekerjaan selesai',
        ),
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
              'Status: ${verificationStatusLabel(status)}',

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
          onChanged: _onlineBusy
              ? null
              : (v) async {
                  setState(() => _onlineBusy = true);
                  final r = await _repo.updateProfile(
                    profile['id'] as String,
                    {'is_online': v},
                  );
                  if (!mounted) return;
                  setState(() => _onlineBusy = false);
                  if (r is Fail<void>) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(r.message)),
                    );
                  } else {
                    await _reload();
                  }
                },
        ),
        const SizedBox(height: 8),
        _loudNotificationCard(),
        const SizedBox(height: 8),
        FutureBuilder<Result<List<Map<String, dynamic>>>>(
          future: _orders,
          builder: (context, snap) {
            // Loading/error TIDAK ditampilkan sebagai 0/Rp0.
            if (snap.connectionState == ConnectionState.waiting) {
              return Row(
                children: [
                  Expanded(
                    child: _stat(context, 'Pesanan masuk hari ini', '...'),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _stat(
                      context,
                      'Nilai pesanan selesai (belum tentu lunas)',
                      '...',
                    ),
                  ),
                ],
              );
            }
            final rows = snap.data;
            if (rows is! Ok<List<Map<String, dynamic>>>) {
              return Card(
                child: ListTile(
                  title: const Text('Statistik belum bisa dimuat'),
                  subtitle: Text(rows?.message ?? 'Periksa koneksi Anda.'),
                  trailing: TextButton(
                    onPressed: _reload,
                    child: const Text('Coba lagi'),
                  ),
                ),
              );
            }
            var today = 0;
            var earned = 0;
            final now = DateTime.now();
            for (final b in rows.value) {
              final created = DateTime.tryParse(
                (b['created_at'] as String?) ?? '',
              )?.toLocal();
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
            return Row(
              children: [
                Expanded(
                  child: _stat(context, 'Pesanan masuk hari ini', '$today'),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _stat(
                    context,
                    // Query ini tidak memuat data pembayaran, jadi
                    // labelnya jujur: belum tentu lunas. Angka
                    // lunas ada di Dompet.
                    'Nilai pesanan selesai (belum tentu lunas)',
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
          Icons.mark_chat_unread,
          'Pesan dari Admin',
          'Lihat dan balas pesan admin SEWAAN',
          '/partner/chat/bantuan',
        ),
        _menu(
          context,
          Icons.local_laundry_service,
          'Laundry Antar Jemput',
          'Tugas mitra laundry + kurir antar jemput',
          '/partner/laundry',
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
