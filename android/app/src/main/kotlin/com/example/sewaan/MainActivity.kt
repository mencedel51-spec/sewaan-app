package com.example.sewaan

// SEWAAN — MethodChannel "sewaan/dnd_access" (Phase 26).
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
// Metode:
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
