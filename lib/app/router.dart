import '../features/wallet_page.dart';
// SEWAAN — Routing (go_router)
// Struktur rute mengikuti peran (Phase 1 §3):
//   /              -> splash + tentukan peran -> beranda peran
//   /auth/*        -> login, daftar, lupa password
//   /customer/*    -> beranda, kategori, cari, pesan, pesanan, profil
//   /partner/*     -> beranda mitra, order masuk, jasa, area, pendapatan
//   /admin/*       -> dashboard, pengguna, mitra, kategori, pesanan, pengaduan
// Penjaga rute (redirect) membaca peran dari provider auth —
// halaman admin TIDAK bisa dibuka pelanggan/mitra (Phase 4 mengisi logika).
import '../features/customer/share_faq_page.dart';
import '../features/laundry/laundry_pages.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/auth_provider.dart';
import '../features/auth/login_page.dart';
import '../features/auth/register_page.dart';
import '../features/auth/splash_page.dart';
import '../features/customer/customer_home_page.dart';
import '../features/customer/checkout_page.dart';
import '../features/customer/customer_profile_page.dart';
import '../features/customer/orders_list_page.dart';
import '../features/customer/partner_detail_page.dart';
import '../features/customer/service_detail_page.dart';
import '../features/customer/service_list_page.dart';
import '../features/kontrakan/kontrakan_detail_page.dart';
import '../features/kontrakan/kontrakan_guide_customer_page.dart';
import '../features/kontrakan/kontrakan_list_page.dart';
import '../features/kontrakan/kontrakan_my_orders_page.dart';
import '../features/kontrakan/kontrakan_payment_page.dart';
import '../features/kontrakan/kontrakan_guide_partner_page.dart';
import '../features/kontrakan/kontrakan_listing_form_page.dart';
import '../features/kontrakan/kontrakan_my_listings_page.dart';
import '../features/kontrakan/kontrakan_partner_orders_page.dart';
import '../features/partner/partner_home_page.dart';
import '../features/admin/admin_dashboard_page.dart';
import '../features/admin/admin_emergency_alerts_page.dart';
import '../features/admin/admin_kontrakan_page.dart';
import '../features/admin/category_order_page.dart';
import '../features/admin/partner_approval_page.dart';
import '../features/admin/admin_users_page.dart';
import '../features/admin/admin_categories_page.dart';
import '../features/admin/admin_orders_page.dart';
import '../features/admin/admin_app_update_page.dart';
import '../features/admin/admin_payout_page.dart';
import '../features/admin/admin_payments_page.dart';
import '../features/admin/admin_complaints_page.dart';
import '../features/admin/admin_reports_page.dart';
import '../features/admin/admin_weekly_report_page.dart';
import '../features/admin/admin_registration_page.dart';
import '../features/admin/display_settings_page.dart';
import '../features/chat/chat_list_page.dart';
import '../features/chat/chat_thread_page.dart';
import '../features/complaints/complaint_page.dart';
import '../features/complaints/emergency_page.dart';
import '../features/customer/search_page.dart';
import '../features/notification/notification_list_page.dart';
import '../features/partner/incoming_order_page.dart';
import '../features/partner/partner_booking_detail_page.dart';
import '../features/partner/partner_orders_page.dart';
import '../features/partner/partner_profile_page.dart';
import '../features/partner/partner_register_page.dart';
import '../features/partner/partner_services_page.dart';
import '../features/partner/partner_today_schedule_page.dart';
import '../features/partner/partner_verification_page.dart';
import '../features/partner/partner_wallet_page.dart';
import '../features/review/review_page.dart';
import 'app_flavor.dart';

final sewaanRouterProvider = Provider<GoRouter>((ref) {
  final auth = ref.watch(authStateProvider);
  return GoRouter(
    initialLocation: '/',
    redirect: (context, state) {
      final loggedIn = auth.isLoggedIn;
      final location = state.matchedLocation;
      // Phase 6 (flavors): each app stays in its own area.
      if (AppFlavorConfig.isPartner) {
        if (location == '/') {
          return auth.isLoggedIn ? '/partner' : location;
        }
        if (location.startsWith('/customer') || location.startsWith('/admin')) {
          return '/partner';
        }
      } else if (location == '/partner' || location.startsWith('/partner/')) {
        return '/customer';
      }
      final isAuthRoute = location.startsWith('/auth');
      if (!loggedIn && !isAuthRoute && location != '/') {
        return '/auth/login';
      }
      if (loggedIn && isAuthRoute) {
        return '/';
      }
      // Penjaga peran untuk /admin — diisi penuh di Phase 4 + 7.
      if (location.startsWith('/admin') && auth.role != 'admin') {
        return '/';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/', builder: (_, _) => const SplashPage()),
      GoRoute(path: '/auth/login', builder: (_, _) => const LoginPage()),
      GoRoute(path: '/auth/register', builder: (_, _) => const RegisterPage()),
      GoRoute(
        path: '/customer',
        builder: (_, _) => const CustomerHomePage(),
        routes: [
          // Phase 5: daftar layanan, detail layanan, detail mitra,
          // checkout dan daftar pesanan.
          GoRoute(
            path: 'kategori/:slug',
            builder: (_, state) => ServiceListPage(
              categorySlug: Uri.decodeComponent(state.pathParameters['slug']!),
            ),
          ),
          GoRoute(
            path: 'cari',
            builder: (_, state) =>
                SearchPage(initialQuery: state.uri.queryParameters['q'] ?? ''),
          ),
          GoRoute(
            path: 'pengaduan',
            builder: (_, state) => ComplaintPage(
              initialBookingId: state.uri.queryParameters['bookingId'],
            ),
          ),
          GoRoute(
            path: 'darurat',
            builder: (_, state) => EmergencyPage(
              initialBookingId: state.uri.queryParameters['bookingId'],
            ),
          ),
          // Chat in-app (Bantuan + mitra, 0009_chat.sql).
          GoRoute(
            path: 'chat',
            builder: (_, _) =>
                const ChatListPage(forAdmin: false, forCustomer: true),
          ),
          GoRoute(
            path: 'chat/bantuan',
            builder: (_, _) =>
                const ChatThreadPage(openSupport: true, senderRole: 'customer'),
          ),
          GoRoute(
            path: 'chat/mitra/:conversationId',
            builder: (context, state) => ChatThreadPage(
              conversationId: state.pathParameters['conversationId'],
              senderRole: 'customer',
            ),
          ),
          GoRoute(
            path: 'ulasan/:bookingId',
            builder: (_, state) =>
                ReviewPage(bookingId: state.pathParameters['bookingId']!),
          ),
          GoRoute(
            path: 'layanan/:id',
            builder: (_, state) =>
                ServiceDetailPage(serviceId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'mitra/:id',
            builder: (_, state) => PartnerDetailPage(
              partnerServiceId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(
            path: 'checkout/:partnerServiceId',
            builder: (_, state) => CheckoutPage(
              partnerServiceId: state.pathParameters['partnerServiceId']!,
            ),
          ),
          GoRoute(path: 'pesanan', builder: (_, __) => const OrdersListPage()),
          // Daftar notifikasi (Phase 28): lonceng di Beranda membuka
          // halaman ini; sumbernya tabel notifications.
          GoRoute(
            path: 'notifikasi',
            builder: (_, _) => const NotificationListPage(),
          ),
          // Sewa Kontrakan (Phase 16): kategori rental pertama. Rute
          // statis HARUS di atas 'kontrakan/:id' supaya 'panduan' /
          // 'pesanan' / 'bayar' tidak tertangkap sebagai id listing.
          GoRoute(
            path: 'laundry',
            builder: (_, _) => const CustomerLaundryPage(),
          ),
          GoRoute(
            path: 'kontrakan',
            builder: (_, _) => const KontrakanListPage(),
          ),
          GoRoute(
            path: 'kontrakan/panduan',
            builder: (_, _) => const KontrakanGuideCustomerPage(),
          ),
          GoRoute(
            path: 'kontrakan/pesanan',
            builder: (_, _) => const KontrakanMyOrdersPage(),
          ),
          GoRoute(
            path: 'kontrakan/bayar/:orderId',
            builder: (_, state) =>
                KontrakanPaymentPage(orderId: state.pathParameters['orderId']!),
          ),
          GoRoute(
            path: 'kontrakan/:id',
            builder: (_, state) =>
                KontrakanDetailPage(listingId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: 'profil',
            builder: (_, _) => const CustomerProfilePage(),
          ),
          GoRoute(
            path: 'bagikan-bantuan',
            builder: (_, _) => const ShareFaqPage(),
          ),
          GoRoute(path: 'dompet', builder: (_, _) => const WalletPage()),
          GoRoute(
            path: 'pesanan/:id',
            builder: (_, state) =>
                BookingDetailByIdPage(bookingId: state.pathParameters['id']!),
          ),
        ],
      ),
      GoRoute(
        path: '/partner',
        builder: (_, _) => const PartnerHomePage(),
        routes: [
          GoRoute(
            path: 'daftar',
            builder: (_, _) => const PartnerRegisterPage(),
          ),
          GoRoute(
            path: 'jadwal-hari-ini',
            builder: (_, _) => const PartnerTodaySchedulePage(),
          ),
          GoRoute(
            path: 'pesanan',
            builder: (_, _) => const PartnerOrdersPage(),
          ),
          // Daftar notifikasi (Phase 28): lonceng di Beranda mitra
          // membuka halaman ini; sumbernya tabel notifications.
          GoRoute(
            path: 'notifikasi',
            builder: (_, _) => const NotificationListPage(),
          ),
          // Detail pesanan mitra (Phase 12): ketuk "Detail" di kartu
          // pesanan dan baris Jadwal Hari Ini membuka rute ini.
          GoRoute(
            path: 'pesanan/:id',
            builder: (_, state) => PartnerBookingDetailPage(
              bookingId: state.pathParameters['id']!,
            ),
          ),
          // Layar "pesanan masuk" gaya ojol (Phase 31): dibuka dari
          // notifikasi orderan baru — badan notifikasi, tombol
          // TERIMA/TOLAK, dan full-screen intent saat HP terkunci.
          // Kartu hijau + hitung mundur + tombol besar TOLAK/TERIMA.
          GoRoute(
            path: 'pesanan-masuk/:id',
            builder: (_, state) =>
                IncomingOrderPage(bookingId: state.pathParameters['id']!),
          ),
          // Chat Bantuan mitra (Phase 11, kind 'support_partner',
          // migrasi 0019). Rute ini HARUS di atas '/partner/chat':
          // go_router mencocokkan rute berurutan, dan anak
          // ':conversationId' di bawah 'chat' akan menangkap 'bantuan'
          // sebagai id percakapan bila rute ini diletakkan sesudahnya.
          GoRoute(
            path: 'chat/bantuan',
            builder: (_, _) => const ChatThreadPage(
              openPartnerSupport: true,
              senderRole: 'partner',
            ),
          ),
          // Chat in-app mitra (daftar percakapan + thread balasan).
          GoRoute(
            path: 'chat',
            builder: (_, _) => const ChatListPage(forAdmin: false),
            routes: [
              GoRoute(
                path: ':conversationId',
                builder: (context, state) => ChatThreadPage(
                  conversationId: state.pathParameters['conversationId'],
                  senderRole: 'partner',
                ),
              ),
            ],
          ),
          GoRoute(
            path: 'layanan',
            builder: (_, _) => const PartnerServicesPage(),
          ),
          // Sewa Kontrakan (Phase 16, mitra): listing + panduan + pesanan.
          // Rute statis di atas 'kontrakan/:id/edit' supaya 'baru' /
          // 'panduan' / 'pesanan' tidak tertangkap sebagai id listing.
          GoRoute(
            path: 'laundry',
            builder: (_, _) => const PartnerLaundryPage(),
          ),
          GoRoute(
            path: 'kontrakan',
            builder: (_, _) => const KontrakanMyListingsPage(),
          ),
          GoRoute(
            path: 'kontrakan/panduan',
            builder: (_, _) => const KontrakanGuidePartnerPage(),
          ),
          GoRoute(
            path: 'kontrakan/pesanan',
            builder: (_, _) => const KontrakanPartnerOrdersPage(),
          ),
          GoRoute(
            path: 'kontrakan/baru',
            builder: (_, _) => const KontrakanListingFormPage(),
          ),
          GoRoute(
            path: 'kontrakan/:id/edit',
            builder: (_, state) => KontrakanListingFormPage(
              listingId: state.pathParameters['id']!,
            ),
          ),
          GoRoute(path: 'dompet', builder: (_, _) => const PartnerWalletPage()),
          GoRoute(
            path: 'verifikasi',
            builder: (_, _) => const PartnerVerificationPage(),
          ),
          GoRoute(
            path: 'profil',
            builder: (_, _) => const PartnerProfilePage(),
          ),
        ],
      ),
      GoRoute(
        path: '/admin',
        builder: (_, _) => const AdminDashboardPage(),
        routes: [
          GoRoute(
            path: 'kategori-urutan',
            builder: (_, _) => const CategoryOrderPage(),
          ),
          GoRoute(
            path: 'verifikasi-mitra',
            builder: (_, _) => const PartnerApprovalPage(),
          ),
          GoRoute(path: 'pengguna', builder: (_, _) => const AdminUsersPage()),
          GoRoute(
            path: 'kategori',
            builder: (_, _) => const AdminCategoriesPage(),
          ),
          GoRoute(path: 'pesanan', builder: (_, _) => const AdminOrdersPage()),
          GoRoute(
            path: 'pembayaran',
            builder: (_, _) => const AdminPaymentsPage(),
          ),
          GoRoute(
            path: 'pengaduan',
            builder: (_, _) => const AdminComplaintsPage(),
          ),
          GoRoute(
            path: 'peringatan-darurat',
            builder: (_, _) => const AdminEmergencyAlertsPage(),
          ),
          GoRoute(path: 'laporan', builder: (_, _) => const AdminReportsPage()),
          GoRoute(
            path: 'laporan-mingguan',
            builder: (_, _) => const AdminWeeklyReportPage(),
          ),
          GoRoute(
            path: 'pendaftaran-mitra',
            builder: (_, _) => const AdminRegistrationPage(),
          ),
          GoRoute(
            path: 'pengaturan-tampilan',
            builder: (_, _) => const AdminDisplaySettingsPage(),
          ),
          // Sewa Kontrakan (Phase 16, admin): escrow + listing.
          GoRoute(path: 'laundry', builder: (_, _) => const AdminLaundryPage()),
          GoRoute(
            path: 'kontrakan',
            builder: (_, _) => const AdminKontrakanPage(),
          ),
          GoRoute(
            path: 'pencairan',
            builder: (_, _) => const AdminPayoutPage(),
          ),
          GoRoute(
            path: 'pembaruan-aplikasi',
            builder: (_, _) => const AdminAppUpdatePage(),
          ),
          // Chat Bantuan (admin membaca/membalas percakapan support).
          GoRoute(
            path: 'chat-bantuan',
            builder: (_, _) => const ChatListPage(forAdmin: true),
            routes: [
              GoRoute(
                path: ':conversationId',
                builder: (context, state) => ChatThreadPage(
                  conversationId: state.pathParameters['conversationId'],
                  senderRole: 'admin',
                ),
              ),
            ],
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(title: const Text('SEWAAN')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Halaman tidak ditemukan.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              FilledButton(
                // Beranda sesuai flavor aplikasi ini.
                onPressed: () => context.go(AppFlavorConfig.initialRoute),
                child: const Text('Kembali ke Beranda'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
});
