import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'dnd_access.dart';
import 'notification_inbox.dart';
import 'order_alert_cycle.dart';
import 'strong_vibration.dart';

/// Notifikasi lokal yang kuat untuk mitra saat ada orderan baru.
///
/// Bunyi + getar + prioritas tinggi, supaya orderan sulit terlewat.
/// Rp0, tanpa FCM.
///
/// Batasan jujur: notifikasi ini hanya bisa muncul saat aplikasi mitra
/// sedang berjalan (foreground atau background). Bila aplikasi sudah
/// dimatikan total, tanpa FCM tidak ada yang bisa membangunkannya.
///
/// Phase 26 (11 Des 2026): channel DIPINDAH ke `sewaan_new_order_v3`
/// + suara lewat jalur ALARM + bypass DND.
/// Alasan — Riki minta notifikasi keras tetap bunyi + getar walau HP
/// mode senyap/DND (penting untuk peluncuran: mitra yang HP-nya
/// senyap tidak boleh kehilangan orderan). Dua lapis:
///  1. `audioAttributesUsage: AudioAttributesUsage.alarm` di channel
///     DAN detail: suara lewat STREAM_ALARM. Volume alarm terpisah
///     dari volume dering — mode senyap biasa tidak membisukannya —
///     dan alarm selalu lolos DND.
///  2. Channel diatur `setBypassDnd(true)` lewat DndAccess
///     (MethodChannel ke MainActivity). Hanya efektif bila mitra
///     memberi izin "Akses Jangan Ganggu" di Pengaturan sistem;
///     tanpa izin, Android mengabaikannya dan status di Beranda
///     mitra menampilkan "belum diizinkan" dengan jujur.
/// Channel baru lagi karena pengaturan channel yang SUDAH dibuat di
/// HP tidak berubah walau kode diubah (pelajaran Phase 18b).
///
/// Phase 29 (11 Des 2026): gaya ojol — diagnosis + perbaikan.
/// DIAGNOSIS getar hilang (uji Riki 11 Des 04:26 WIB, pesanan 0011):
/// bunyi JALAN tapi getar TIDAK. Channel v3 sudah benar
/// (`enableVibration` + pola eksplisit); yang menekan getar adalah
/// SISTEM: getar channel notifikasi mengikuti mode dering HP — dalam
/// mode senyap Android menekan getar notifikasi, sementara suara
/// jalur alarm lolos. Jadi mengandalkan getar channel saja tidak
/// pernah cukup.
/// PERBAIKAN:
///  1. Getar LANGSUNG lewat `android.os.Vibrator` (StrongVibration,
///     MethodChannel `sewaan/vibrate`) tiap orderan baru masuk —
///     panggilan perangkat keras ini TIDAK ditekan mode senyap/DND.
///     Getar channel tetap dipertahankan sebagai lapisan kedua.
///  2. Notifikasi `ongoing` (tidak bisa di-swipe hilang) sampai
///     mitra bertindak; dibatalkan saat pesanan tidak lagi pending.
///  3. Tombol aksi TERIMA / TOLAK di notifikasi. Ketuk TERIMA:
///     aplikasi dibuka ke detail pesanan dan transisi Terima dicoba
///     langsung (gagal -> mitra mengetuk Terima manual di detail).
///     TOLAK membuka detail karena penolakan WAJIB alasan (Phase 25)
///     yang tidak bisa diketik dari notifikasi.
///  4. Ulangi bunyi + getar tiap 30 detik selama pesanan masih
///     pending dan belum direspons (maks 10x ≈ 5 menit, lihat
///     partner_notified_orders.dart) — seperti ojol yang terus
///     mengingatkan sampai driver merespons.
///  5. `fullScreenIntent` + kategori alarm: tampil penuh di layar
///     kunci / heads-up di atas aplikasi lain (butuh izin
///     USE_FULL_SCREEN_INTENT di manifest; tanpa izin itu pun
///     notifikasi tetap muncul sebagai heads-up biasa).
///  6. ID notifikasi stabil per pesanan (bukan hashCode acak) supaya
///     pengulangan memperbarui notifikasi yang sama dan pembatalan
///     setelah restart aplikasi tetap mengenai notifikasi yang benar.
class PartnerOrderNotifier {
  PartnerOrderNotifier._();

  static final PartnerOrderNotifier instance = PartnerOrderNotifier._();

  /// Channel AKTIF untuk orderan baru mitra.
  static const String channelId = 'sewaan_new_order_v3';

  /// Channel LAMA (Phase 18b dan sebelumnya). Tidak lagi dipakai;
  /// dihapus saat init supaya tidak tertinggal di pengaturan sistem.
  static const List<String> legacyChannelIds = [
    'sewaan_new_order',
    'sewaan_new_order_v2',
  ];

  static const String channelName = 'Orderan baru';
  static const String channelDescription =
      'Notifikasi orderan baru untuk mitra';

  /// ID aksi tombol di notifikasi orderan baru.
  static const String acceptActionId = 'terima';
  static const String rejectActionId = 'tolak';

  /// Pola getar eksplisit: langsung getar 500ms, jeda 200ms, getar
  /// 500ms, jeda 200ms, getar 500ms. Lebih keras didengar/dirasakan
  /// daripada mengandalkan pola default sistem. (Int64List, bukan
  /// List<int> — itu tipe yang diminta plugin notifikasi.)
  /// Catatan Phase 29: ini lapisan KEDUA. Getar yang menembus senyap
  /// adalah getar langsung StrongVibration (lihat di atas).
  static final Int64List vibrationPattern =
      Int64List.fromList(const [0, 500, 200, 500, 200, 500]);

  static final AndroidNotificationChannel channel =
      AndroidNotificationChannel(
        channelId,
        channelName,
        description: channelDescription,
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        vibrationPattern: vibrationPattern,
        audioAttributesUsage: AudioAttributesUsage.alarm,
      );

  static final AndroidNotificationDetails newOrderDetails =
      AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        vibrationPattern: vibrationPattern,
        enableLights: true,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        // Phase 29, gaya ojol:
        // - ongoing: tidak bisa di-swipe hilang sampai mitra bertindak.
        // - fullScreenIntent + kategori alarm: tampil penuh di layar
        //   kunci / heads-up di atas aplikasi lain.
        // - Tombol TERIMA / TOLAK langsung di notifikasi.
        //   cancelNotification: false — notifikasi HANYA hilang bila
        //   aplikasi membatalkannya (pesanan diterima/ditolak/tidak
        //   lagi pending), supaya ketuk TOLAK lalu batal di dialog
        //   alasan tidak menghilangkan pengingat.
        ongoing: true,
        fullScreenIntent: true,
        category: AndroidNotificationCategory.alarm,
        actions: const [
          AndroidNotificationAction(
            acceptActionId,
            'Terima',
            showsUserInterface: true,
            cancelNotification: false,
          ),
          AndroidNotificationAction(
            rejectActionId,
            'Tolak',
            showsUserInterface: true,
            cancelNotification: false,
          ),
        ],
      );

  /// Detail untuk notifikasi kotak masuk (Phase 28): SAMA SEKALI
  /// BUKAN detail orderan baru — tanpa ongoing, tanpa full-screen,
  /// tanpa tombol TERIMA/TOLAK. Notifikasi keputusan admin harus
  /// bisa di-swipe hilang seperti notifikasi biasa.
  static final AndroidNotificationDetails inboxDetails =
      AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        vibrationPattern: vibrationPattern,
        enableLights: true,
        audioAttributesUsage: AudioAttributesUsage.alarm,
      );

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _ready = false;

  /// Phase 36: diagnostik peringatan orderan yang bisa dibaca dari
  /// HP mitra (Beranda menampilkan kartu ini). Tanpa ini, kegagalan
  /// diam-diam (izin notifikasi ditolak, init gagal, show melempar)
  /// tidak pernah terlihat — mitra hanya tahu "tidak bunyi" tanpa
  /// tahu kenapa. Semua field nullable = belum pernah terjadi.
  final ValueNotifier<AlertDiagnostics> diagnostics =
      ValueNotifier<AlertDiagnostics>(const AlertDiagnostics());

  void _updateDiagnostics(AlertDiagnostics next) {
    diagnostics.value = next;
  }

  /// Aksi terakhir dari notifikasi orderan baru (ketuk badan / tombol
  /// TERIMA / TOLAK). Diisi oleh callback plugin — callback bisa
  /// terpanggil SEBELUM aplikasi selesai bootstrap (cold start lewat
  /// notifikasi: init() notifier jalan sebelum Supabase), jadi
  /// callback HANYA menyimpan; Beranda mitra yang mengonsumsi dan
  /// mengeksekusinya setelah aplikasi siap.
  final ValueNotifier<PendingOrderAction?> pendingAction =
      ValueNotifier<PendingOrderAction?>(null);

  /// Phase 31: putaran peringatan TERAKHIR yang dikirim (per pesanan).
  /// Diisi tiap [showNewOrder] dipanggil — termasuk pengulangan tiap
  /// 30 detik. Layar "pesanan masuk" mendengarkan ini dan mereset
  /// hitung mundurnya ke 30 tiap putaran baru dimulai.
  final ValueNotifier<AlertCycleEvent?> lastAlertCycle =
      ValueNotifier<AlertCycleEvent?>(null);

  /// Ambil + kosongkan aksi yang menunggu (sekali pakai).
  PendingOrderAction? consumePendingAction() {
    final action = pendingAction.value;
    pendingAction.value = null;
    return action;
  }

  /// Apakah izin notifikasi sistem Android sudah diberikan (Android
  /// 13+). null = tidak bisa diperiksa (mis. di test / platform lain).
  /// DIPERIKSA di init() setelah meminta izin — hasilnya ditampilkan
  /// jujur di Beranda (Phase 36): kartu "aktif" lama hanya memeriksa
  /// DND, padahal tanpa izin ini notifikasi sistem tidak tampil sama
  /// sekali walau DND diizinkan.
  Future<bool?> areNotificationsEnabled() async {
    final android = _plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    try {
      return await android?.areNotificationsEnabled();
    } catch (_) {
      return null;
    }
  }

  Future<void> init() async {
    // Phase 36: init TIDAK BOLEH melempar — main_partner memanggilnya
    // sebelum bootstrap aplikasi; bila init gagal, aplikasi harus
    // tetap jalan (dengan _ready=false + diagnostik yang jujur),
    // bukan crash di layar hitam. Kegagalan dicatat di diagnostics.
    try {
      const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
      const settings = InitializationSettings(android: androidInit);
      await _plugin.initialize(
        settings,
        onDidReceiveNotificationResponse: (response) {
          final action = parseOrderAction(
            payload: response.payload,
            actionId: response.actionId,
          );
          if (action != null) pendingAction.value = action;
        },
      );
      final android = _plugin
          .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin
          >();
      // Hapus channel lama (mungkin bisu di HP ini), lalu buat channel
      // baru yang segar dengan suara + getar + importance max.
      for (final legacy in legacyChannelIds) {
        await android?.deleteNotificationChannel(legacy);
      }
      await android?.createNotificationChannel(channel);
      // Lapis 2 (Phase 26): minta channel menembus DND. Hanya efektif
      // bila mitra memberi izin "Akses Jangan Ganggu"; tanpa izin,
      // panggilan ini tidak berpengaruh (hasilnya diabaikan — status
      // jujur ditampilkan di Beranda mitra).
      await DndAccess.applyBypassDnd(channelId);
      await android?.requestNotificationsPermission();
      final enabled = await areNotificationsEnabled();
      _ready = true;
      _updateDiagnostics(
        diagnostics.value.copyWith(notificationsEnabled: enabled),
      );
    } catch (e) {
      _ready = false;
      _updateDiagnostics(
        diagnostics.value.copyWith(initError: e.toString()),
      );
    }
  }

  /// Tampilkan notifikasi orderan baru. [totalLabel] sudah diformat
  /// rupiah, mis. "Rp150.000". [bookingId] dipakai untuk payload
  /// (aksi TERIMA/TOLAK) dan ID notifikasi yang stabil.
  /// Phase 36 (temuan uji live 11 Des 2026, pesanan 0013: tidak ada
  /// bunyi/getar/kartu sama sekali):
  ///  1. Getar LANGSUNG jalan DULU — sebelumnya getar dipanggil
  ///     SETELAH show(); bila show() melempar, getar tidak pernah
  ///     jalan. Sekarang kegagalan show tidak bisa membungkam getar.
  ///  2. show() dibungkus try/catch — gagal tampil (mis. izin
  ///     notifikasi sistem ditolak) tidak melempar ke polling.
  ///  3. Setiap percobaan dicatat di [diagnostics] (waktu, pesanan,
  ///     getar ok?, tampil ok?, error) supaya bisa dibaca dari HP.
  /// Phase 31: badan notifikasi membawa "Sisa 30 detik" (teks statis
  /// per putaran — lihat order_alert_cycle.dart soal kenapa bukan
  /// detak per detik), dan tiap pemanggilan menandai putaran baru
  /// supaya layar "pesanan masuk" mereset hitung mundurnya.
  Future<void> showNewOrder({
    required String bookingId,
    required String code,
    required String totalLabel,
  }) async {
    if (!_ready) {
      _updateDiagnostics(
        diagnostics.value.copyWith(
          lastAlertAt: DateTime.now(),
          lastAlertBookingId: bookingId,
          lastAlertVibrateOk: false,
          lastAlertShowOk: false,
          lastAlertError:
              'Notifier belum siap (init gagal / belum selesai).',
        ),
      );
      return;
    }
    // Getar dulu (lihat di atas) — gagal getar tidak boleh
    // menggagalkan notifikasi.
    var vibrateOk = false;
    try {
      vibrateOk = await StrongVibration.vibrateNewOrder();
    } catch (_) {
      vibrateOk = false;
    }
    var showOk = false;
    String? error;
    try {
      await _plugin.show(
        notificationIdForBooking(bookingId),
        'Orderan baru: $code',
        newOrderBody(totalLabel: totalLabel),
        NotificationDetails(android: newOrderDetails),
        payload: orderActionPayload(bookingId),
      );
      showOk = true;
    } catch (e) {
      showOk = false;
      error = e.toString();
    }
    lastAlertCycle.value = AlertCycleEvent(
      bookingId: bookingId,
      startedAt: DateTime.now(),
    );
    _updateDiagnostics(
      diagnostics.value.copyWith(
        lastAlertAt: DateTime.now(),
        lastAlertBookingId: bookingId,
        lastAlertVibrateOk: vibrateOk,
        lastAlertShowOk: showOk,
        lastAlertError: error,
      ),
    );
  }

  /// Catat hasil polling terakhir (dipanggil Beranda Mitra tiap
  /// polling 30 detik). Tampil di kartu diagnostik supaya mitra bisa
  /// membedakan "polling tidak jalan" vs "polling jalan tapi tidak
  /// ada orderan baru" vs "orderan baru terdeteksi tapi peringatan
  /// gagal". [error] != null = polling GAGAL (myBookings bukan Ok) —
  /// kegagalan polling harus terlihat, bukan senyap (temuan uji live
  /// 11 Des 2026). Polling sukses menghapus error terakhir.
  /// [alertedCount] = jumlah peringatan yang benar-benar dikirim
  /// polling ini (diisi di akhir _pollNewOrders; 0 bila jalurnya
  /// berhenti sebelum loop peringatan).
  void recordPoll({
    required DateTime at,
    int? pendingCount,
    int? freshCount,
    int? alertedCount,
    String? error,
  }) {
    _updateDiagnostics(
      diagnostics.value.copyWith(
        lastPollAt: at,
        lastPollPending: pendingCount,
        lastPollFresh: freshCount,
        lastPollAlerted: alertedCount,
        lastPollError: error,
        clearPollError: error == null,
      ),
    );
  }

  /// Peringatan UJI (tombol "Tes Notifikasi" di Beranda Mitra, Phase
  /// 36): menampilkan notifikasi + getar langsung TANPA membuat
  /// pesanan, supaya Riki bisa menguji di HP-nya sendiri apakah bunyi
  /// / getar / tampil jalan. Tanpa payload (diketuk pun tidak membuka
  /// apa-apa) dan TANPA menyentuh lastAlertCycle (supaya hitung mundur
  /// layar "pesanan masuk" yang sedang berjalan tidak direset).
  /// Hasilnya dicatat di [diagnostics] seperti peringatan asli.
  ///
  /// [fullScreenIntent]: true = seperti orderan asli (fullScreenIntent
  /// + kategori alarm). false = varian TANPA fullScreenIntent —
  /// diagnosis 11 Des 2026: di HP Riki izin "notifikasi layar penuh"
  /// MATI, dan ada kemungkinan `show()` dengan fullScreenIntent
  /// justru gagal total di Infinix Android 14 ini (bukan turun jadi
  /// heads-up seperti yang diklaim komentar lama). Dua varian ini
  /// membedakannya: bila varian B tampil tapi A tidak, fullScreenIntent
  /// adalah penyebabnya; bila keduanya tidak tampil, penyebabnya di
  /// channel / polling.
  Future<void> showTestAlert({bool fullScreenIntent = true}) async {
    final testId = fullScreenIntent ? 'tes-notifikasi' : 'tes-tanpa-layar-penuh';
    if (!_ready) {
      _updateDiagnostics(
        diagnostics.value.copyWith(
          lastAlertAt: DateTime.now(),
          lastAlertBookingId: testId,
          lastAlertVibrateOk: false,
          lastAlertShowOk: false,
          lastAlertError:
              'Notifier belum siap (init gagal / belum selesai).',
        ),
      );
      return;
    }
    var vibrateOk = false;
    try {
      vibrateOk = await StrongVibration.vibrateNewOrder();
    } catch (_) {
      vibrateOk = false;
    }
    var showOk = false;
    String? error;
    try {
      // Detail tes: channel SAMA dengan orderan asli (jadi bila
      // channel-nya mati di Pengaturan, tes ini pun gagal — itu
      // justru yang ingin dibuktikan), tapi TANPA ongoing dan TANPA
      // tombol Terima/Tolak (tidak ada pesanan sungguhan).
      final details = AndroidNotificationDetails(
        channelId,
        channelName,
        channelDescription: channelDescription,
        importance: Importance.max,
        priority: Priority.high,
        playSound: true,
        enableVibration: true,
        vibrationPattern: vibrationPattern,
        enableLights: true,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        fullScreenIntent: fullScreenIntent,
        category: AndroidNotificationCategory.alarm,
      );
      await _plugin.show(
        fullScreenIntent ? 0 : 2,
        'Tes notifikasi SEWAAN MITRA',
        fullScreenIntent
            ? 'Varian layar penuh — bila kamu melihat ini + merasakan '
                'getar, peringatan orderan berfungsi.'
            : 'Varian tanpa layar penuh — bila kamu melihat ini + '
                'merasakan getar, peringatan orderan berfungsi.',
        NotificationDetails(android: details),
      );
      showOk = true;
    } catch (e) {
      showOk = false;
      error = e.toString();
    }
    _updateDiagnostics(
      diagnostics.value.copyWith(
        lastAlertAt: DateTime.now(),
        lastAlertBookingId: testId,
        lastAlertVibrateOk: vibrateOk,
        lastAlertShowOk: showOk,
        lastAlertError: error,
      ),
    );
  }

  /// Batalkan notifikasi orderan baru (pesanan sudah tidak pending).
  /// Aman dipanggil walau notifikasi tidak ada.
  Future<void> cancelNewOrder(String bookingId) async {
    if (!_ready) return;
    // Phase 36c: pembatalan TIDAK BOLEH melempar ke polling — bila
    // cancel gagal (mis. ID bermasalah), polling harus tetap jalan
    // ke loop peringatan. (Sebelum ronde ini, cancel yang melempar
    // di loop notifikasi basi menggugurkan seluruh polling.)
    try {
      await _plugin.cancel(notificationIdForBooking(bookingId));
    } catch (_) {
      // Notifikasi basi yang gagal dibatalkan akan hilang sendiri
      // saat pesanan tidak pending; bukan alasan mematikan polling.
    }
  }

  /// Sampaikan notifikasi dari kotak masuk (Phase 28): ambil baris
  /// notifications yang belum dibaca, tampilkan masing-masing
  /// sebagai notifikasi lokal lewat channel v3 (bunyi jalur alarm +
  /// getar — mengikuti aturan notifikasi keras), lalu tandai dibaca.
  /// Dipanggil dari polling 30 detik Beranda mitra. Gagal memuat /
  /// gagal menandai tidak boleh mematikan polling pesanan.
  Future<void> deliverUnreadInbox() async {
    if (!_ready) return;
    List<Map<String, dynamic>> unread;
    try {
      unread = await fetchUnreadNotifications();
    } catch (_) {
      return;
    }
    for (final row in unread) {
      final message = inboxMessageFor(row);
      try {
        await _plugin.show(
          (row['id'] as String? ?? message.title).hashCode.abs(),
          message.title,
          message.body,
          NotificationDetails(android: inboxDetails),
        );
      } catch (_) {
        continue;
      }
      try {
        await markNotificationsRead([row['id'] as String]);
      } catch (_) {
        // Sudah tampil; akan ditandai di polling berikutnya.
      }
    }
  }
}

/// Jenis aksi mitra dari notifikasi orderan baru.
enum OrderActionKind {
  /// Ketuk tombol TERIMA di notifikasi.
  accept,

  /// Ketuk tombol TOLAK di notifikasi.
  reject,

  /// Ketuk badan notifikasi (bukan tombol).
  open,
}

/// Satu aksi mitra dari notifikasi orderan baru.
class PendingOrderAction {
  const PendingOrderAction({required this.kind, required this.bookingId});

  final OrderActionKind kind;
  final String bookingId;

  @override
  bool operator ==(Object other) =>
      other is PendingOrderAction &&
      other.kind == kind &&
      other.bookingId == bookingId;

  @override
  int get hashCode => Object.hash(kind, bookingId);

  @override
  String toString() => 'PendingOrderAction($kind, $bookingId)';
}

/// Payload notifikasi orderan baru: `booking:<id>`.
String orderActionPayload(String bookingId) => 'booking:$bookingId';

/// Urai aksi dari callback notifikasi. [actionId] null = ketuk badan
/// notifikasi. Payload bukan `booking:<id>` atau kosong -> null
/// (diabaikan, bukan crash).
PendingOrderAction? parseOrderAction({
  required String? payload,
  required String? actionId,
}) {
  if (payload == null || !payload.startsWith('booking:')) return null;
  final bookingId = payload.substring('booking:'.length);
  if (bookingId.isEmpty) return null;
  final kind = switch (actionId) {
    PartnerOrderNotifier.acceptActionId => OrderActionKind.accept,
    PartnerOrderNotifier.rejectActionId => OrderActionKind.reject,
    _ => OrderActionKind.open,
  };
  return PendingOrderAction(kind: kind, bookingId: bookingId);
}

/// ID notifikasi yang STABIL per pesanan (int 32-bit).
/// Diambil dari 8 karakter heks pertama ID pesanan (UUID Supabase) —
/// stabil antar restart aplikasi, tidak seperti String.hashCode yang
/// boleh berubah antar proses. Stabil itu penting: pengulangan memakai
/// ID yang sama (memperbarui, bukan menumpuk), dan pembatalan setelah
/// restart tetap mengenai notifikasi yang benar.
/// ID non-UUID / terlalu pendek -> fallback hashCode.
/// ID notifikasi Android yang stabil untuk satu pesanan.
///
/// Phase 36c (AKAR MASALAH, 11 Des 2026): versi lama mengembalikan
/// 8 digit hex pertama UUID sebagai int — nilainya bisa melebihi
/// 2^31-1 (mis. pesanan 0013: 0x82A0532E = 2.191.545.134).
/// Platform channel mengirim int sebesar itu sebagai Long, dan kode
/// native flutter_local_notifications 17.2.4 melempar
/// ClassCastException saat `(Integer) arguments.get(...)` — BAIK di
/// cancel() MAUPUN di show() (`(int) arguments.get("id")`).
/// Akibatnya: loop pembatalan notifikasi basi di polling MELEMPAR di
/// pesanan pertama yang ID-nya meluap, seluruh `_pollNewOrders`
/// gugur SEBELUM loop peringatan — polling mencatat "N baru" tapi
/// showNewOrder TIDAK PERNAH dipanggil (diagnostik Riki 12:33 WIB:
/// "10 pending, 6 baru", peringatan terakhir tetap 12:26:17 dari
/// tombol tes). Tombol tes lolos karena memakai ID 0 dan 2.
/// Masker ke 31 bit supaya SELALU muat di int 32-bit bertanda;
/// deterministik per pesanan (cancel harus memakai ID yang sama
/// dengan show). ID yang tadinya sudah muat TIDAK BERUBAH (bit atas
/// sudah 0), jadi notifikasi yang sudah tampil tetap bisa dibatalkan.
int notificationIdForBooking(String bookingId) {
  final hex = bookingId.replaceAll('-', '');
  int? parsed;
  if (hex.length >= 8) {
    parsed = int.tryParse(hex.substring(0, 8), radix: 16);
  }
  final masked = (parsed ?? bookingId.hashCode) & 0x7FFFFFFF;
  return masked == 0 ? 1 : masked;
}

/// Diagnostik peringatan orderan (Phase 36) — nilai yang tidak bisa
/// berubah (immutable) + copyWith. Semua field nullable/0 = belum
/// pernah terjadi. Ditampilkan di kartu diagnostik Beranda Mitra
/// supaya kegagalan diam-diam bisa dibaca dari HP (temuan uji live
/// 11 Des 2026: pesanan 0013 masuk tanpa bunyi/getar/kartu dan tidak
/// ada yang bisa menjelaskan kenapa).
class AlertDiagnostics {
  const AlertDiagnostics({
    this.initError,
    this.notificationsEnabled,
    this.lastAlertAt,
    this.lastAlertBookingId,
    this.lastAlertVibrateOk,
    this.lastAlertShowOk,
    this.lastAlertError,
    this.lastPollAt,
    this.lastPollPending = 0,
    this.lastPollFresh = 0,
    this.lastPollAlerted = 0,
    this.lastPollError,
  });

  /// init() notifier melempar (null = init sukses / belum dicoba).
  final String? initError;

  /// Izin notifikasi sistem Android (null = belum diperiksa).
  final bool? notificationsEnabled;

  /// Percobaan peringatan terakhir (showNewOrder).
  final DateTime? lastAlertAt;
  final String? lastAlertBookingId;
  final bool? lastAlertVibrateOk;
  final bool? lastAlertShowOk;
  final String? lastAlertError;

  /// Polling terakhir Beranda Mitra.
  final DateTime? lastPollAt;
  final int lastPollPending;
  final int lastPollFresh;

  /// Jumlah peringatan orderan baru yang BENAR-BENAR dikirim polling
  /// terakhir (bukan hanya jumlah "baru" yang terlihat). Diagnosis
  /// 11 Des 2026: polling 12:25:31 mencatat "8 pending, 4 baru"
  /// tapi TIDAK ADA peringatan untuk pesanan sungguhan — angka ini
  /// membedakan "polling melihat orderan baru" vs "peringatan
  /// benar-benar dikirim". Bila fresh > 0 tapi alerted = 0, jalurnya
  /// berhenti di tengah (lihat lastPollError).
  final int lastPollAlerted;

  /// Kegagalan polling terakhir (myBookings bukan Ok) — null = polling
  /// terakhir sukses / belum pernah gagal. Polling yang gagal diam-diam
  /// return tanpa peringatan (temuan uji live 11 Des 2026: harus
  /// terlihat, bukan senyap).
  final String? lastPollError;

  AlertDiagnostics copyWith({
    String? initError,
    bool? notificationsEnabled,
    DateTime? lastAlertAt,
    String? lastAlertBookingId,
    bool? lastAlertVibrateOk,
    bool? lastAlertShowOk,
    String? lastAlertError,
    DateTime? lastPollAt,
    int? lastPollPending,
    int? lastPollFresh,
    int? lastPollAlerted,
    String? lastPollError,

    /// true = hapus error polling terakhir (polling sukses lagi).
    /// copyWith memakai `??` sehingga null tidak bisa menghapus —
    /// perlu flag eksplisit ini.
    bool clearPollError = false,
  }) {
    return AlertDiagnostics(
      initError: initError ?? this.initError,
      notificationsEnabled: notificationsEnabled ?? this.notificationsEnabled,
      lastAlertAt: lastAlertAt ?? this.lastAlertAt,
      lastAlertBookingId: lastAlertBookingId ?? this.lastAlertBookingId,
      lastAlertVibrateOk: lastAlertVibrateOk ?? this.lastAlertVibrateOk,
      lastAlertShowOk: lastAlertShowOk ?? this.lastAlertShowOk,
      lastAlertError: lastAlertError ?? this.lastAlertError,
      lastPollAt: lastPollAt ?? this.lastPollAt,
      lastPollPending: lastPollPending ?? this.lastPollPending,
      lastPollFresh: lastPollFresh ?? this.lastPollFresh,
      lastPollAlerted: lastPollAlerted ?? this.lastPollAlerted,
      lastPollError: clearPollError
          ? null
          : (lastPollError ?? this.lastPollError),
    );
  }

  /// Ringkasan satu baris untuk kartu diagnostik (null = belum ada
  /// percobaan peringatan sama sekali).
  String? get lastAlertSummary {
    final at = lastAlertAt;
    final id = lastAlertBookingId;
    if (at == null || id == null) return null;
    final hh = at.hour.toString().padLeft(2, '0');
    final mm = at.minute.toString().padLeft(2, '0');
    final ss = at.second.toString().padLeft(2, '0');
    final vibrate = lastAlertVibrateOk == true ? 'getar OK' : 'getar GAGAL';
    final shown = lastAlertShowOk == true ? 'tampil OK' : 'tampil GAGAL';
    return '$hh:$mm:$ss • $vibrate • $shown';
  }
}
