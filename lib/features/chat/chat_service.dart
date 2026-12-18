// SEWAAN - Chat in-app (Bantuan + mitra).
//
// SATU sistem chat bersama untuk kedua percakapan:
//   (1) Bantuan: konsumen <-> admin   (kind = 'support')
//   (2) Chat mitra: konsumen <-> mitra (kind = 'partner', MENGGANTIKAN
//       chat WhatsApp; nomor WhatsApp tidak ditampilkan di aplikasi).
//
// Pengiriman pesan: polling (Timer ~10 detik di halaman thread + refresh
// saat dibuka/setelah kirim). Realtime Supabase bisa ditambahkan nanti.
// Tabel + RLS ada di supabase/migrations/0009_chat.sql. Tabel chat HARUS
// sudah diterapkan ke cloud (supabase/run-push-0009-chat.sh) sebelum chat
// berfungsi di APK.
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../app/app_flavor.dart';
import '../../core/supabase_client.dart';

/// Ringkasan satu percakapan untuk daftar percakapan.
class ChatConversation {
  const ChatConversation({
    required this.id,
    required this.kind,
    required this.customerId,
    required this.partnerId,
    required this.bookingId,
    required this.createdAt,
    required this.lastMessageAt,
    required this.title,
    required this.lastMessageBody,
    required this.unreadCount,
    this.avatarPath,
  });

  final String id;
  final String kind; // 'support' | 'partner'
  final String customerId;
  final String? partnerId;
  final String? bookingId;
  final DateTime createdAt;
  final DateTime? lastMessageAt;

  /// Nama lawan bicara (nama konsumen, atau nama tampil mitra).
  final String title;
  final String? lastMessageBody;

  /// Pesan dari lawan bicara yang belum dibaca (read_at IS NULL).
  final int unreadCount;

  /// Foto lawan bicara (0045), null = inisial.
  final String? avatarPath;
}

/// Satu pesan chat.
class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.senderRole,
    required this.body,
    required this.createdAt,
    required this.readAt,
    required this.isMine,
  });

  final String id;
  final String conversationId;
  final String senderId;
  final String senderRole; // 'customer' | 'partner' | 'admin'
  final String body;
  final DateTime createdAt;
  final DateTime? readAt;
  final bool isMine;
}

class ChatService {
  static SupabaseClient get _db => SewaanSupabase.client;
  static String? get _uid => SewaanSupabase.userId;

  static DateTime? _parseDate(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    return DateTime.tryParse(value.toString());
  }

  /// Buka (atau buat bila belum ada) percakapan Bantuan milik konsumen
  /// yang sedang login. Satu konsumen = satu percakapan support.
  static Future<String> openSupportConversation() async {
    final uid = _uid;
    if (uid == null) throw Exception('Anda belum login.');
    final existing = await _db
        .from('conversations')
        .select('id')
        .eq('kind', 'support')
        .eq('customer_id', uid)
        .maybeSingle();
    if (existing != null) return existing['id'] as String;
    try {
      final inserted = await _db
          .from('conversations')
          .insert({
            'kind': 'support',
            'customer_id': uid,
            'partner_id': null,
            'booking_id': null,
          })
          .select('id')
          .single();
      return inserted['id'] as String;
    } on PostgrestException catch (e) {
      // Balapan: percakapan dibuat bersamaan (unique index). Ambil yang ada.
      if (e.code == '23505') {
        final retry = await _db
            .from('conversations')
            .select('id')
            .eq('kind', 'support')
            .eq('customer_id', uid)
            .single();
        return retry['id'] as String;
      }
      rethrow;
    }
  }

  /// Buka (atau buat bila belum ada) percakapan Bantuan milik MITRA
  /// yang sedang login (Phase 11, migrasi 0019, kind 'support_partner').
  /// Satu mitra = satu percakapan Bantuan. Baris memakai customer_id =
  /// id pengguna mitra itu sendiri dan partner_id = id yang sama, supaya
  /// kebijakan RLS yang sudah ada (insert/select/pesan) mengizinkan mitra
  /// tanpa perubahan kebijakan; admin membaca/membalas lewat is_admin().
  /// Thread ini terpisah dari thread 'support' milik akun yang sama bila
  /// akun itu juga berperan sebagai pelanggan.
  static Future<String> openPartnerSupportConversation() async {
    final uid = _uid;
    if (uid == null) throw Exception('Anda belum login.');
    final existing = await _db
        .from('conversations')
        .select('id')
        .eq('kind', 'support_partner')
        .eq('partner_id', uid)
        .maybeSingle();
    if (existing != null) return existing['id'] as String;
    try {
      final inserted = await _db
          .from('conversations')
          .insert({
            'kind': 'support_partner',
            'customer_id': uid,
            'partner_id': uid,
            'booking_id': null,
          })
          .select('id')
          .single();
      return inserted['id'] as String;
    } on PostgrestException catch (e) {
      // Balapan: percakapan dibuat bersamaan (unique index). Ambil yang ada.
      if (e.code == '23505') {
        final retry = await _db
            .from('conversations')
            .select('id')
            .eq('kind', 'support_partner')
            .eq('partner_id', uid)
            .single();
        return retry['id'] as String;
      }
      rethrow;
    }
  }

  /// Buka (atau buat) chat mitra untuk satu pesanan. [bookingId] adalah id
  /// bookings; mitra diambil dari bookings.partner_id -> partner_profiles
  /// -> user_id (partner_id di conversations adalah id pengguna mitra).
  static Future<String> openPartnerConversationForBooking(
    String bookingId,
  ) async {
    final uid = _uid;
    if (uid == null) throw Exception('Anda belum login.');
    final booking = await _db
        .from('bookings')
        .select('partner_id')
        .eq('id', bookingId)
        .maybeSingle();
    final partnerProfileId = booking?['partner_id'] as String?;
    if (partnerProfileId == null) {
      throw Exception('Mitra pesanan ini tidak ditemukan.');
    }
    final partnerUserId = await _partnerUserId(partnerProfileId);
    return _openPartnerConversation(
      customerId: uid,
      partnerUserId: partnerUserId,
      bookingId: bookingId,
    );
  }

  /// Buka (atau buat) chat pelanggan untuk satu pesanan, dari sisi
  /// MITRA (perintah Riki 11 Des 2026 17:09 WIB — tombol "Chat
  /// Pelanggan" di detail pesanan mitra). Thread-nya SAMA dengan yang
  /// dilihat pelanggan lewat "Chat Mitra" (kind 'partner', terikat
  /// booking yang sama). Hanya mitra pemilik pesanan yang boleh:
  /// partner_profiles.user_id pesanan harus sama dengan pengguna yang
  /// login. Membuat percakapan baru dari sisi mitra butuh migrasi
  /// 0033 (kebijakan insert conversations); membuka yang sudah ada
  /// jalan tanpa migrasi itu.
  static Future<String> openCustomerConversationForBooking(
    String bookingId,
  ) async {
    final uid = _uid;
    if (uid == null) throw Exception('Anda belum login.');
    final booking = await _db
        .from('bookings')
        .select('customer_id, partner_id')
        .eq('id', bookingId)
        .maybeSingle();
    final customerId = booking?['customer_id'] as String?;
    final partnerProfileId = booking?['partner_id'] as String?;
    if (customerId == null || partnerProfileId == null) {
      throw Exception('Pesanan ini tidak ditemukan.');
    }
    final partnerUserId = await _partnerUserId(partnerProfileId);
    if (partnerUserId != uid) {
      throw Exception('Pesanan ini bukan pesanan Anda.');
    }
    return _openPartnerConversation(
      customerId: customerId,
      partnerUserId: uid,
      bookingId: bookingId,
    );
  }

  /// Buka (atau buat) chat penyewa <-> pemilik untuk satu pesanan
  /// kontrakan (Phase 37, migrasi 0034). Boleh dipanggil dari kedua
  /// sisi: penyewa (tombol "Chat Pemilik") maupun pemilik (tombol
  /// "Chat Penyewa") — thread-nya sama (kind 'partner', terikat
  /// pesanan kontrakan). Pengguna login harus salah satu pihak
  /// pesanan itu. Membuat thread baru dari sisi pemilik butuh
  /// migrasi 0034 di cloud; sisi penyewa tercakup kebijakan dasar.
  static Future<String> openKontrakanOrderConversation(
    String kontrakanOrderId,
  ) async {
    final uid = _uid;
    if (uid == null) throw Exception('Anda belum login.');
    final order = await _db
        .from('kontrakan_orders')
        .select('renter_id, listing_id')
        .eq('id', kontrakanOrderId)
        .maybeSingle();
    final renterId = order?['renter_id'] as String?;
    final listingId = order?['listing_id'] as String?;
    if (renterId == null || listingId == null) {
      throw Exception('Pesanan kontrakan ini tidak ditemukan.');
    }
    final listing = await _db
        .from('kontrakan_listings')
        .select('owner_id')
        .eq('id', listingId)
        .maybeSingle();
    final ownerProfileId = listing?['owner_id'] as String?;
    if (ownerProfileId == null) {
      throw Exception('Kontrakan pesanan ini tidak ditemukan.');
    }
    final ownerUserId = await _partnerUserId(ownerProfileId);
    if (uid != renterId && uid != ownerUserId) {
      throw Exception('Pesanan kontrakan ini bukan pesanan Anda.');
    }
    return _openPartnerConversation(
      customerId: renterId,
      partnerUserId: ownerUserId,
      bookingId: null,
      kontrakanOrderId: kontrakanOrderId,
    );
  }

  /// Buka (atau buat) chat mitra dari kartu/layanan mitra, tanpa pesanan.
  /// [partnerProfileId] adalah id partner_profiles.
  static Future<String> openPartnerConversationForPartner(
    String partnerProfileId,
  ) async {
    final uid = _uid;
    if (uid == null) throw Exception('Anda belum login.');
    final partnerUserId = await _partnerUserId(partnerProfileId);
    return _openPartnerConversation(
      customerId: uid,
      partnerUserId: partnerUserId,
      bookingId: null,
    );
  }

  static Future<String> _partnerUserId(String partnerProfileId) async {
    final profile = await _db
        .from('partner_profiles')
        .select('user_id')
        .eq('id', partnerProfileId)
        .maybeSingle();
    final userId = profile?['user_id'] as String?;
    if (userId == null) throw Exception('Mitra ini tidak ditemukan.');
    return userId;
  }

  /// Cari thread kind 'partner' yang sudah ada untuk pasangan +
  /// ikatan (booking/kontrakan) ini. null bila belum ada.
  ///
  /// kontrakan_order_id hanya disentuh bila perlu: sebelum migrasi
  /// 0034 di-push kolomnya belum ada di cloud, dan jalur chat jasa
  /// yang lama tidak boleh ikut rusak karenanya. Untuk chat tanpa
  /// ikatan (dari kartu mitra) filter kontrakan_order_id IS NULL
  /// dicoba dulu (supaya thread kontrakan tidak ikut tertangkap
  /// sesudah 0034); bila kolomnya belum ada (42703), jatuh kembali
  /// ke pencarian lama.
  static Future<String?> _findPartnerConversation({
    required String customerId,
    required String partnerUserId,
    required String? bookingId,
    required String? kontrakanOrderId,
  }) async {
    Future<Map<String, dynamic>?> run({required bool filterKontrakan}) {
      var query = _db
          .from('conversations')
          .select('id')
          .eq('kind', 'partner')
          .eq('customer_id', customerId)
          .eq('partner_id', partnerUserId);
      if (bookingId == null) {
        query = query.isFilter('booking_id', null);
      } else {
        query = query.eq('booking_id', bookingId);
      }
      if (kontrakanOrderId != null) {
        query = query.eq('kontrakan_order_id', kontrakanOrderId);
      } else if (filterKontrakan) {
        query = query.isFilter('kontrakan_order_id', null);
      }
      return query.maybeSingle();
    }

    Map<String, dynamic>? existing;
    if (kontrakanOrderId == null && bookingId == null) {
      try {
        existing = await run(filterKontrakan: true);
      } on PostgrestException catch (e) {
        if (e.code != '42703') rethrow;
        existing = await run(filterKontrakan: false);
      }
    } else {
      existing = await run(filterKontrakan: false);
    }
    return existing?['id'] as String?;
  }

  static Future<String> _openPartnerConversation({
    required String customerId,
    required String partnerUserId,
    required String? bookingId,
    String? kontrakanOrderId,
  }) async {
    final existingId = await _findPartnerConversation(
      customerId: customerId,
      partnerUserId: partnerUserId,
      bookingId: bookingId,
      kontrakanOrderId: kontrakanOrderId,
    );
    if (existingId != null) return existingId;
    try {
      final inserted = await _db
          .from('conversations')
          .insert({
            'kind': 'partner',
            'customer_id': customerId,
            'partner_id': partnerUserId,
            'booking_id': bookingId,
            if (kontrakanOrderId != null)
              'kontrakan_order_id': kontrakanOrderId,
          })
          .select('id')
          .single();
      return inserted['id'] as String;
    } on PostgrestException catch (e) {
      if (e.code == '23505') {
        final retryId = await _findPartnerConversation(
          customerId: customerId,
          partnerUserId: partnerUserId,
          bookingId: bookingId,
          kontrakanOrderId: kontrakanOrderId,
        );
        if (retryId != null) return retryId;
      }
      rethrow;
    }
  }

  /// Daftar percakapan untuk mitra yang login (kind='partner') atau admin
  /// (kind='support'). Diurutkan pesan terakhir dulu. Setiap baris membawa
  /// nama lawan bicara, pratinjau pesan terakhir, dan jumlah belum dibaca.
  static Future<List<ChatConversation>> listConversations({
    required bool forAdmin,
    bool forCustomer = false,
  }) async {
    final uid = _uid;
    if (uid == null) throw Exception('Anda belum login.');
    // Admin melihat SEMUA percakapan Bantuan: 'support' (pelanggan)
    // dan 'support_partner' (mitra, Phase 11); mitra hanya percakapan
    // partner miliknya (partner_id = id pengguna mitra yang login).
    final List<Map<String, dynamic>> convRows;
    if (forAdmin) {
      convRows = List<Map<String, dynamic>>.from(
        await _db
            .from('conversations')
            .select(
              'id, kind, customer_id, partner_id, booking_id, created_at, last_message_at',
            )
            .inFilter('kind', const ['support', 'support_partner'])
            .order('last_message_at', ascending: false, nullsFirst: false)
            .order('created_at', ascending: false),
      );
    } else if (forCustomer) {
      // Pelanggan: percakapan mitra miliknya (customer_id = saya).
      convRows = List<Map<String, dynamic>>.from(
        await _db
            .from('conversations')
            .select(
              'id, kind, customer_id, partner_id, booking_id, created_at, last_message_at',
            )
            .eq('kind', 'partner')
            .eq('customer_id', uid)
            .order('last_message_at', ascending: false, nullsFirst: false)
            .order('created_at', ascending: false),
      );
    } else {
      convRows = List<Map<String, dynamic>>.from(
        await _db
            .from('conversations')
            .select(
              'id, kind, customer_id, partner_id, booking_id, created_at, last_message_at',
            )
            .eq('kind', 'partner')
            .eq('partner_id', uid)
            .order('last_message_at', ascending: false, nullsFirst: false)
            .order('created_at', ascending: false),
      );
    }
    if (convRows.isEmpty) return const [];

    final ids = convRows.map((r) => r['id'] as String).toList();
    // Lawan bicara di kedua daftar ini selalu konsumen: admin membalas
    // konsumen, mitra membalas konsumen. (Nama usaha mitra hanya dipakai
    // sebagai judul thread di sisi konsumen, lihat fetchConversation.)
    // Lawan bicara: pelanggan melihat mitra; mitra/admin melihat
    // pelanggan.
    final customerIds = convRows
        .map(
          (r) => forCustomer
              ? (r['partner_id'] as String? ?? '')
              : r['customer_id'] as String,
        )
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();

    final users = <String, String>{};
    final avatars = <String, String?>{};
    if (customerIds.isNotEmpty) {
      final userRows = await _db
          .from('users')
          .select('id, full_name, avatar_url')
          .inFilter('id', customerIds);
      for (final row in userRows as List) {
        final map = row as Map<String, dynamic>;
        users[map['id'] as String] =
            (map['full_name'] as String?) ??
            (forCustomer ? 'Mitra' : 'Pelanggan');
        avatars[map['id'] as String] = map['avatar_url'] as String?;
      }
    }
    // Pesan terakhir + jumlah belum dibaca per percakapan (satu query).
    final lastBody = <String, String>{};
    final unread = <String, int>{};
    // Peran saya di daftar ini: admin bila forAdmin, mitra bila flavor
    // partner, konsumen bila flavor consumer. Satu UID bisa memegang dua
    // peran, jadi "pesan lawan" dinilai dari sender_role, bukan UID.
    final myRole = forAdmin
        ? 'admin'
        : (AppFlavorConfig.isPartner ? 'partner' : 'customer');
    final messageRows = await _db
        .from('chat_messages')
        .select(
          'conversation_id, body, created_at, sender_id, sender_role, read_at',
        )
        .inFilter('conversation_id', ids)
        .order('created_at', ascending: false);
    for (final row in messageRows as List) {
      final map = row as Map<String, dynamic>;
      final convId = map['conversation_id'] as String;
      lastBody.putIfAbsent(convId, () => (map['body'] as String?) ?? '');
      final senderRole = map['sender_role'] as String?;
      final fromOther = senderRole != null && senderRole.isNotEmpty
          ? senderRole != myRole
          : map['sender_id'] != uid;
      if (fromOther && map['read_at'] == null) {
        unread[convId] = (unread[convId] ?? 0) + 1;
      }
    }

    return convRows.map((row) {
      final convId = row['id'] as String;
      final customerId = row['customer_id'] as String;
      final partnerId = row['partner_id'] as String?;
      final title = forCustomer
          ? (users[partnerId] ?? 'Mitra')
          : (users[customerId] ?? 'Pelanggan');
      return ChatConversation(
        id: convId,
        kind: row['kind'] as String,
        customerId: customerId,
        partnerId: partnerId,
        bookingId: row['booking_id'] as String?,
        createdAt: _parseDate(row['created_at']) ?? DateTime.now(),
        lastMessageAt: _parseDate(row['last_message_at']),
        title: title,
        lastMessageBody: lastBody[convId],
        unreadCount: unread[convId] ?? 0,
        avatarPath: forCustomer ? avatars[partnerId] : avatars[customerId],
      );
    }).toList();
  }

  /// Judul thread untuk pengguna yang sedang login: nama lawan bicara.
  /// Konsumen di chat Bantuan melihat 'Bantuan'; admin/mitra melihat nama
  /// konsumen; konsumen di chat mitra melihat nama tampil mitra.
  static Future<ChatConversation> fetchConversation(String id) async {
    final uid = _uid;
    if (uid == null) throw Exception('Anda belum login.');
    final row = await _db
        .from('conversations')
        .select(
          'id, kind, customer_id, partner_id, booking_id, created_at, last_message_at',
        )
        .eq('id', id)
        .single();
    final kind = row['kind'] as String;
    final customerId = row['customer_id'] as String;
    final partnerId = row['partner_id'] as String?;
    String title;
    String? avatarPath;
    // Bantuan (pelanggan maupun mitra): pemilik thread melihat
    // 'Bantuan'; admin melihat nama pemiliknya.
    if (kind == 'support' || kind == 'support_partner') {
      if (customerId == uid) {
        title = 'Bantuan';
      } else {
        title = await _userName(customerId, fallback: 'Pelanggan');
      }
    } else {
      if (partnerId == uid) {
        title = await _userName(customerId, fallback: 'Pelanggan');
      } else {
        title = await _partnerDisplayName(partnerId, fallback: 'Mitra');
        if (partnerId != null) {
          final avatarRow = await _db
              .from('users')
              .select('avatar_url')
              .eq('id', partnerId)
              .maybeSingle();
          avatarPath = avatarRow?['avatar_url'] as String?;
        }
      }
    }
    return ChatConversation(
      id: row['id'] as String,
      kind: kind,
      customerId: customerId,
      partnerId: partnerId,
      bookingId: row['booking_id'] as String?,
      createdAt: _parseDate(row['created_at']) ?? DateTime.now(),
      lastMessageAt: _parseDate(row['last_message_at']),
      title: title,
      lastMessageBody: null,
      unreadCount: 0,
      avatarPath: avatarPath,
    );
  }

  static Future<String> _userName(
    String userId, {
    required String fallback,
  }) async {
    final row = await _db
        .from('users')
        .select('full_name')
        .eq('id', userId)
        .maybeSingle();
    return (row?['full_name'] as String?) ?? fallback;
  }

  static Future<String> _partnerDisplayName(
    String? partnerUserId, {
    required String fallback,
  }) async {
    if (partnerUserId == null) return fallback;
    final row = await _db
        .from('partner_profiles')
        .select('display_name')
        .eq('user_id', partnerUserId)
        .maybeSingle();
    return (row?['display_name'] as String?) ?? fallback;
  }

    /// Total pesan belum dibaca di semua percakapan (untuk badge di
    /// beranda admin/mitra). "Belum dibaca" dinilai dari peran pengirim
    /// (lihat listConversations), bukan dari UID.
    static Future<int> totalUnread({required bool forAdmin}) async {
      final items = await listConversations(forAdmin: forAdmin);
      var total = 0;
      for (final item in items) {
        total += item.unreadCount;
      }
      return total;
    }

  /// Semua pesan satu percakapan, terlama dulu.
  static Future<List<ChatMessage>> getMessages(
    String conversationId, {
    String? myRole,
  }) async {
    final uid = _uid;
    if (uid == null) throw Exception('Anda belum login.');
    final rows = await _db
        .from('chat_messages')
        .select(
          'id, conversation_id, sender_id, sender_role, body, created_at, read_at',
        )
        .eq('conversation_id', conversationId)
        .order('created_at', ascending: true);
    return (rows as List).map((row) {
      final map = row as Map<String, dynamic>;
        // "Pesan saya" dinilai dari peran pengirim, bukan UID: satu UID
        // bisa memegang dua peran (pemilik yang juga mitra). Bila
        // sender_role tersedia, bandingkan dengan peran saya di thread
        // ini (myRole); bila tidak tersedia, jatuh kembali ke UID.
        final role = (map['sender_role'] as String?) ?? '';
        final isMine = role.isNotEmpty
            ? (myRole != null && myRole.isNotEmpty
                ? role == myRole
                : map['sender_id'] == uid)
            : map['sender_id'] == uid;
      return ChatMessage(
        id: map['id'] as String,
        conversationId: map['conversation_id'] as String,
        senderId: map['sender_id'] as String,
        senderRole: map['sender_role'] as String,
        body: (map['body'] as String?) ?? '',
        createdAt: _parseDate(map['created_at']) ?? DateTime.now(),
        readAt: _parseDate(map['read_at']),
        isMine: isMine,
      );
    }).toList();
  }

  /// Kirim satu pesan sebagai peran [senderRole] ('customer'/'partner'/'admin').
  static Future<void> sendMessage({
    required String conversationId,
    required String senderRole,
    required String body,
  }) async {
    final uid = _uid;
    if (uid == null) throw Exception('Anda belum login.');
    final text = body.trim();
    if (text.isEmpty) throw Exception('Pesan masih kosong.');
    await _db.from('chat_messages').insert({
      'conversation_id': conversationId,
      'sender_id': uid,
      'sender_role': senderRole,
      'body': text,
    });
  }

    /// Tandai semua pesan lawan bicara di percakapan ini sebagai dibaca.
    /// "Lawan bicara" dinilai dari peran ([myRole]) bila diberikan, bukan
    /// dari UID -- satu UID bisa memegang dua peran (pemilik yang juga
    /// mitra), sehingga pesan peran lawan dengan UID yang sama pun ikut
    /// tertandai dibaca saat dibaca di thread ini.
    static Future<void> markAsRead(
      String conversationId, {
      String? myRole,
    }) async {
      final uid = _uid;
      if (uid == null) return;
      final builder = _db
          .from('chat_messages')
          .update({'read_at': DateTime.now().toIso8601String()})
          .eq('conversation_id', conversationId);
      if (myRole != null && myRole.isNotEmpty) {
        await builder.neq('sender_role', myRole).isFilter('read_at', null);
      } else {
        await builder.neq('sender_id', uid).isFilter('read_at', null);
      }
    }
}
