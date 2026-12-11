package com.example.sewaan

// SEWAAN — MethodChannel "sewaan/dnd_access" (Phase 26) +
// "sewaan/vibrate" (Phase 29).
//
// Notifikasi keras mitra harus tetap bunyi + getar walau HP mode
// senyap/DND. Dua lapis (lihat lib/core/partner_order_notifier.dart):
//  1. Suara lewat jalur ALARM (diatur dari Dart, tanpa native).
//  2. Channel diatur setBypassDnd(true) — HANYA efektif bila mitra
//     memberi izin "Akses Jangan Ganggu" di Pengaturan sistem.
//     Android tidak mengizinkan aplikasi memaksa bunyi menembus
//     senyap tanpa izin itu; tanpa izin, panggilan di sini tidak
//     berpengaruh dan aplikasi menampilkan status "belum diizinkan".
//
// Phase 29 — getar langsung: getar channel notifikasi ditekan mode
// senyap (uji Riki 11 Des 04:26 WIB: bunyi jalan, getar tidak).
// MethodChannel "sewaan/vibrate" memicu android.os.Vibrator secara
// langsung — panggilan perangkat keras ini TIDAK ditekan mode senyap
// maupun DND. Metode:
//  - vibrateNewOrder {pattern} -> Boolean (API 26+: VibrationEffect
//    waveform; di bawah itu vibrate(pattern, -1) legacy).
//  - cancelVibration -> hentikan getar yang sedang berjalan.
//
// Metode DND:
//  - isDndAccessGranted -> Boolean (API 23+; di bawah itu tidak ada
//    pembatasan DND, jadi true).
//  - applyBypassDnd {channelId} -> Boolean, true hanya bila izin
//    sudah diberikan (bila tidak, false).
//  - openDndSettings -> buka halaman Pengaturan "Akses Jangan
//    Ganggu" untuk aplikasi ini (deep-link paket; fallback ke
//    halaman umum bila perangkat tidak mendukungnya).
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "sewaan/dnd_access",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isDndAccessGranted" -> result.success(isDndAccessGranted())
                "applyBypassDnd" -> {
                    val channelId = call.argument<String>("channelId")
                    result.success(applyBypassDnd(channelId))
                }
                "openDndSettings" -> {
                    openDndSettings()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Phase 29: getar langsung (android.os.Vibrator). Dipanggil
        // tiap orderan baru masuk — tidak ditekan mode senyap/DND,
        // tidak seperti getar channel notifikasi (uji 11 Des 04:26
        // WIB: bunyi jalan, getar channel tidak).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "sewaan/vibrate",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "vibrateNewOrder" -> {
                    val pattern = call.argument<List<Int>>("pattern")
                    result.success(vibratePattern(pattern))
                }
                "cancelVibration" -> {
                    vibrator()?.cancel()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Phase 36: buka halaman Pengaturan "Notifikasi" aplikasi
        // (temuan uji live 11 Des 2026: izin notifikasi sistem
        // ditolak = show() diam-diam tidak tampil; mitra harus bisa
        // memperbaikinya dari kartu status di Beranda, bukan menebak).
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "sewaan/notification_settings",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "openNotificationSettings" -> {
                    openNotificationSettings()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /// Buka halaman Pengaturan "Notifikasi" untuk aplikasi ini
    /// (deep-link paket; fallback ke halaman detail aplikasi).
    private fun openNotificationSettings() {
        val withPackage =
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        try {
            startActivity(withPackage)
        } catch (_: Exception) {
            try {
                startActivity(
                    Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                        data = Uri.parse("package:$packageName")
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    },
                )
            } catch (_: Exception) {
                // Tidak ada yang bisa dilakukan; kartu status tetap
                // menampilkan "ditolak" dan mitra membuka Pengaturan
                // manual.
            }
        }
    }
    private fun vibrator(): Vibrator? =
        getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator

    /// Getar satu pola penuh (tanpa ulang). Pola: [tunda, getar,
    /// jeda, getar, ...] dalam milidetik. Pola kosong / tidak valid
    /// -> false, tanpa crash.
    private fun vibratePattern(pattern: List<Int>?): Boolean {
        if (pattern.isNullOrEmpty()) return false
        val vibrator = vibrator() ?: return false
        if (!vibrator.hasVibrator()) return false
        val timings = pattern.map { it.toLong() }.toLongArray()
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                vibrator.vibrate(
                    VibrationEffect.createWaveform(timings, -1),
                )
            } else {
                @Suppress("DEPRECATION")
                vibrator.vibrate(timings, -1)
            }
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun notificationManager(): NotificationManager? =
        getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    private fun isDndAccessGranted(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return notificationManager()?.isNotificationPolicyAccessGranted ?: false
    }

    private fun applyBypassDnd(channelId: String?): Boolean {
        if (channelId.isNullOrEmpty()) return false
        if (!isDndAccessGranted()) return false
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
        val manager = notificationManager() ?: return false
        val channel = manager.getNotificationChannel(channelId) ?: return false
        channel.setBypassDnd(true)
        manager.createNotificationChannel(channel)
        return true
    }

    private fun openDndSettings() {
        val withPackage =
            Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        try {
            startActivity(withPackage)
        } catch (_: Exception) {
            startActivity(
                Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                },
            )
        }
    }
}
